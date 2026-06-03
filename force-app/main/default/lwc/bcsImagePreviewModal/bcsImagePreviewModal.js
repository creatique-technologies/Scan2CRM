import { api } from 'lwc';
import LightningModal from 'lightning/modal';

export default class BcsImagePreviewModal extends LightningModal {
  @api header;
  @api imageUrl;

  handleClose() {
    this.close();
  }
}